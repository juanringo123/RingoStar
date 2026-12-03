import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/xtream_models.dart';
import '../services/cache_service.dart';
import '../services/mpv_config.dart';
import '../services/player_manager.dart';
import '../services/storage_service.dart';
import '../services/xtream_service.dart';
import '../theme/app_theme.dart';
import '../widgets/tivimate_catalog_view.dart';
import '../widgets/tivimate_live_view.dart';
import '../widgets/tv_focusable.dart';
import '../widgets/tv_sidebar.dart';
import '../widgets/tv_text_field.dart';
import 'login_screen.dart';
import 'player_screen.dart';
import 'series_detail_screen.dart';
import 'vod_detail_screen.dart';

/// Tata letak utama bergaya TiviMate dengan Navigation Drawer collapsible di kiri,
/// Live TV 3-Kolom + Preview/Fullscreen, Movies & Series Hero + Carousel, Search Global,
/// Favorit, dan Pengaturan Akun.
class DashboardScreen extends StatefulWidget {
  final XtreamService service;
  final XtreamAuthResponse authResponse;

  const DashboardScreen({
    super.key,
    required this.service,
    required this.authResponse,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  final GlobalKey<TiviMateLiveViewState> _liveViewKey = GlobalKey();

  TvNavSection _selectedSection = TvNavSection.liveTv;
  bool _sidebarExpanded = false;
  bool _isLiveFullscreen = false;

  final Map<TvNavSection, FocusNode> _sidebarNodes = {
    TvNavSection.search: FocusNode(),
    TvNavSection.liveTv: FocusNode(),
    TvNavSection.movies: FocusNode(),
    TvNavSection.series: FocusNode(),
    TvNavSection.favorites: FocusNode(),
    TvNavSection.settings: FocusNode(),
  };

  bool _playerReady = false;

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  // Data Live TV
  List<XtreamCategory> _liveCategories = [];
  List<LiveStream> _liveStreams = [];
  bool _loadingLive = true;
  String? _liveError;

  // Data Movies (VOD)
  List<XtreamCategory> _vodCategories = [];
  List<VodStream> _vodStreams = [];
  bool _loadingVod = false;
  bool _vodLoaded = false;
  String? _vodError;

  // Data Series
  List<XtreamCategory> _seriesCategories = [];
  List<SeriesItem> _seriesItems = [];
  bool _loadingSeries = false;
  bool _seriesLoaded = false;
  String? _seriesError;

  // Favorit & Preferensi
  List<FavoriteItem> _favorites = [];
  FavoriteType? _favoriteFilter;
  String _liveFormat = 'ts';
  String _defaultAspectRatio = 'fit';
  String _decoderMode = 'hw_plus';
  String _audioOutput = 'audiotrack';
  int _audioDelayMs = 0;
  int _cacheSizeBytes = 0;
  bool _loadingCacheSize = false;
  bool _clearingCache = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _searchController.addListener(() {
      final q = _searchController.text.trim().toLowerCase();
      if (_searchQuery != q) {
        setState(() => _searchQuery = q);
      }
    });

    _initDashboard();
  }

  Future<void> _switchDecoderMode(String mode) async {
    if (_decoderMode == mode && MediaPlayerManager.instance.isReady) return;
    if (mounted) {
      setState(() {
        _decoderMode = mode;
        _playerReady = false;
      });
    }
    await MediaPlayerManager.instance.switchDecoderMode(mode);
    if (mounted) {
      setState(() => _playerReady = MediaPlayerManager.instance.isReady);
    }
  }

  Future<void> _switchAudioOutput(String ao) async {
    if (_audioOutput == ao && MediaPlayerManager.instance.isReady) return;
    if (mounted) {
      setState(() {
        _audioOutput = ao;
        _playerReady = false;
      });
    }
    await MediaPlayerManager.instance.switchAudioOutput(ao);
    if (mounted) {
      setState(() => _playerReady = MediaPlayerManager.instance.isReady);
    }
  }

  Future<void> _updateAudioDelay(int nextMs) async {
    await MediaPlayerManager.instance.setAudioDelayMs(nextMs);
    if (mounted) {
      setState(() => _audioDelayMs = MediaPlayerManager.instance.audioDelayMs);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      MediaPlayerManager.instance.stop();
    }
  }

  Future<void> _initDashboard() async {
    _favorites = await StorageService.loadFavorites();
    _liveFormat = await StorageService.loadLiveFormat();
    _defaultAspectRatio = await StorageService.loadAspectRatio();
    _decoderMode = await StorageService.loadDecoderMode();
    _audioOutput = await StorageService.loadAudioOutput();
    _audioDelayMs = await StorageService.loadAudioDelayMs();
    await MediaPlayerManager.instance.ensureInitialized(
      decoderMode: _decoderMode,
      audioOutput: _audioOutput,
      audioDelayMs: _audioDelayMs,
    );
    if (mounted) {
      setState(() => _playerReady = MediaPlayerManager.instance.isReady);
    }
    await _loadLiveData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    for (final node in _sidebarNodes.values) {
      node.dispose();
    }
    MediaPlayerManager.instance.stop();
    widget.service.dispose();
    super.dispose();
  }

  Future<void> _loadLiveData({bool forceRefresh = false}) async {
    if (!forceRefresh && _liveStreams.isNotEmpty) return;
    setState(() {
      _loadingLive = true;
      _liveError = null;
    });
    try {
      final results = await Future.wait([
        widget.service.getLiveCategories(),
        widget.service.getLiveStreams(),
      ]);
      if (!mounted) return;
      setState(() {
        _liveCategories = results[0] as List<XtreamCategory>;
        _liveStreams = results[1] as List<LiveStream>;
        _loadingLive = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingLive = false;
        _liveError = 'Gagal memuat Live TV: $e';
      });
    }
  }

  Future<void> _loadVodData({bool forceRefresh = false}) async {
    if (!forceRefresh && _vodLoaded) return;
    setState(() {
      _loadingVod = true;
      _vodError = null;
    });
    try {
      final results = await Future.wait([
        widget.service.getVodCategories(),
        widget.service.getVodStreams(),
      ]);
      if (!mounted) return;
      setState(() {
        _vodCategories = results[0] as List<XtreamCategory>;
        _vodStreams = results[1] as List<VodStream>;
        _loadingVod = false;
        _vodLoaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingVod = false;
        _vodError = 'Gagal memuat daftar film: $e';
      });
    }
  }

  Future<void> _loadSeriesData({bool forceRefresh = false}) async {
    if (!forceRefresh && _seriesLoaded) return;
    setState(() {
      _loadingSeries = true;
      _seriesError = null;
    });
    try {
      final results = await Future.wait([
        widget.service.getSeriesCategories(),
        widget.service.getSeries(),
      ]);
      if (!mounted) return;
      setState(() {
        _seriesCategories = results[0] as List<XtreamCategory>;
        _seriesItems = results[1] as List<SeriesItem>;
        _loadingSeries = false;
        _seriesLoaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingSeries = false;
        _seriesError = 'Gagal memuat daftar series: $e';
      });
    }
  }

  void _onSelectSection(TvNavSection section) {
    if (_selectedSection == section) return;

    // Putuskan stream Live TV saat keluar dari tab Live TV agar suara tidak berjalan di latar belakang
    if (_selectedSection == TvNavSection.liveTv &&
        section != TvNavSection.liveTv) {
      MediaPlayerManager.instance.stop();
    }

    setState(() {
      _selectedSection = section;
      if (section != TvNavSection.liveTv) {
        _isLiveFullscreen = false;
      }
    });

    if (section == TvNavSection.liveTv) {
      _loadLiveData();
    } else if (section == TvNavSection.movies) {
      _loadVodData();
    } else if (section == TvNavSection.series) {
      _loadSeriesData();
    } else if (section == TvNavSection.search) {
      _loadLiveData();
      _loadVodData();
      _loadSeriesData();
    } else if (section == TvNavSection.favorites) {
      StorageService.loadFavorites().then((list) {
        if (mounted) setState(() => _favorites = list);
      });
    } else if (section == TvNavSection.settings) {
      setState(() {
        _audioOutput = MediaPlayerManager.instance.audioOutput;
        _audioDelayMs = MediaPlayerManager.instance.audioDelayMs;
      });
      _refreshCacheSize();
    }
  }

  Future<void> _refreshCacheSize() async {
    if (_loadingCacheSize) return;
    setState(() => _loadingCacheSize = true);
    final size = await CacheService.getCacheSizeBytes();
    if (!mounted) return;
    setState(() {
      _cacheSizeBytes = size;
      _loadingCacheSize = false;
    });
  }

  Future<void> _clearCacheManually() async {
    if (_clearingCache) return;
    setState(() => _clearingCache = true);
    final result = await CacheService.clearCacheNow();
    if (!mounted) return;
    setState(() {
      _cacheSizeBytes = result.bytesAfter;
      _clearingCache = false;
    });
    final freedLabel = CacheService.formatBytes(result.bytesFreed);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.bytesFreed > 0
              ? 'Cache Berhasil Dibersihkan! ($freedLabel dibebaskan)'
              : 'Cache Berhasil Dibersihkan!',
        ),
      ),
    );
  }

  bool _isFavoriteItem(FavoriteType type, int id) {
    return _favorites.any((e) => e.type == type && e.id == id);
  }

  Future<void> _toggleFavorite(FavoriteItem item) async {
    final updated = await StorageService.toggleFavorite(item);
    if (mounted) setState(() => _favorites = updated);
  }

  void _openLivePlayerFromSearch(LiveStream ch) {
    MediaPlayerManager.instance.stop();
    final idx = _liveStreams.indexWhere((e) => e.streamId == ch.streamId);
    final playlist = idx >= 0 ? _liveStreams : [ch];
    final safeIdx = idx >= 0 ? idx : 0;
    final url = widget.service.buildLiveUrl(
      ch.streamId,
      extension: _liveFormat,
    );
    Navigator.of(context)
        .push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          service: widget.service,
          mediaType: PlayerMediaType.live,
          title: ch.name,
          subtitle: ch.num > 0 ? 'Saluran #${ch.num}' : 'Live TV',
          streamUrl: url,
          artworkUrl: ch.streamIcon,
          liveChannels: playlist,
          initialIndex: safeIdx,
          initialLiveFormat: _liveFormat,
        ),
      ),
    )
        .then((_) async {
      final favs = await StorageService.loadFavorites();
      if (mounted) setState(() => _favorites = favs);
    });
  }

  void _openVodDetail(VodStream vod) {
    MediaPlayerManager.instance.stop();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VodDetailScreen(
          service: widget.service,
          vod: vod,
          initialFavorite: _isFavoriteItem(FavoriteType.vod, vod.streamId),
          onFavoritesUpdated: (updated) {
            if (mounted) setState(() => _favorites = updated);
          },
        ),
      ),
    );
  }

  void _openSeriesDetail(SeriesItem series) {
    MediaPlayerManager.instance.stop();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SeriesDetailScreen(
          service: widget.service,
          series: series,
          initialFavorite: _isFavoriteItem(FavoriteType.series, series.seriesId),
          onFavoritesUpdated: (updated) {
            if (mounted) setState(() => _favorites = updated);
          },
        ),
      ),
    );
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keluar dari Akun?'),
        content: const Text(
          'Kredensial tersimpan akan dihapus dan Anda akan kembali ke halaman login Xtream Codes.',
        ),
        actions: [
          TvFocusable(
            autofocus: true,
            borderRadius: BorderRadius.circular(7),
            onPressed: () => Navigator.of(ctx).pop(false),
            builder: (_, isFocused) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              color: isFocused ? AppTheme.accentBlue : AppTheme.surface,
              child: const Text('Batal'),
            ),
          ),
          TvFocusable(
            borderRadius: BorderRadius.circular(7),
            onPressed: () => Navigator.of(ctx).pop(true),
            builder: (_, isFocused) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              color: isFocused ? AppTheme.danger : AppTheme.danger.withAlpha(190),
              child: const Text(
                'Logout',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await MediaPlayerManager.instance.stop();
      await StorageService.clearCredentials();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  Future<void> _confirmExitApp() async {
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keluar dari Ringo Star?'),
        content: const Text(
          'Apakah Anda yakin ingin menutup aplikasi Ringo Star?',
        ),
        actions: [
          TvFocusable(
            autofocus: true,
            borderRadius: BorderRadius.circular(7),
            onPressed: () => Navigator.of(ctx).pop(false),
            builder: (_, isFocused) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              color: isFocused ? AppTheme.accentBlue : AppTheme.surface,
              child: const Text('Batal'),
            ),
          ),
          TvFocusable(
            borderRadius: BorderRadius.circular(7),
            onPressed: () => Navigator.of(ctx).pop(true),
            builder: (_, isFocused) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              color: isFocused ? AppTheme.danger : AppTheme.danger.withAlpha(190),
              child: const Text(
                'Keluar',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (shouldExit == true) {
      await MediaPlayerManager.instance.stop();
      SystemNavigator.pop();
    }
  }

  void _handleDashboardBack() {
    if (_isLiveFullscreen) {
      _liveViewKey.currentState?.handleSystemBack();
      return;
    }
    if (_selectedSection != TvNavSection.liveTv) {
      _onSelectSection(TvNavSection.liveTv);
      return;
    }
    if (!_sidebarExpanded) {
      _sidebarNodes[_selectedSection]?.requestFocus();
      return;
    }
    _confirmExitApp();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          _handleDashboardBack();
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.background,
        body: SafeArea(
          top: !_isLiveFullscreen,
          bottom: !_isLiveFullscreen,
          left: !_isLiveFullscreen,
          right: !_isLiveFullscreen,
          child: Row(
            children: [
              if (!_isLiveFullscreen)
                TvSidebar(
                  selectedSection: _selectedSection,
                  isExpanded: _sidebarExpanded,
                  onSidebarFocusChanged: (hasFocus) {
                    if (_sidebarExpanded != hasFocus) {
                      setState(() => _sidebarExpanded = hasFocus);
                    }
                  },
                  onSelectSection: _onSelectSection,
                  userInfo: widget.authResponse.userInfo,
                  itemFocusNodes: _sidebarNodes,
                ),
              Expanded(
                child: FocusTraversalGroup(
                  policy: OrderedTraversalPolicy(),
                  child: _buildMainContent(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMainContent() {
    switch (_selectedSection) {
      case TvNavSection.liveTv:
        final livePlayer = MediaPlayerManager.instance.player;
        final liveController = MediaPlayerManager.instance.controller;
        if (!_playerReady || livePlayer == null || liveController == null) {
          return const Center(
            child: CircularProgressIndicator(color: AppTheme.accentBlue),
          );
        }
        return TiviMateLiveView(
          key: _liveViewKey,
          service: widget.service,
          player: livePlayer,
          videoController: liveController,
          categories: _liveCategories,
          streams: _liveStreams,
          favorites: _favorites,
          liveFormat: _liveFormat,
          defaultAspectRatio: _defaultAspectRatio,
          decoderMode: _decoderMode,
          isLoading: _loadingLive,
          loadError: _liveError,
          onRetry: () => _loadLiveData(forceRefresh: true),
          onFavoritesChanged: (updated) {
            if (mounted) setState(() => _favorites = updated);
          },
          onLiveFormatChanged: (fmt) {
            if (mounted) setState(() => _liveFormat = fmt);
          },
          onAspectRatioChanged: (ratio) {
            if (mounted) setState(() => _defaultAspectRatio = ratio);
          },
          onDecoderModeChanged: _switchDecoderMode,
          onFullscreenChanged: (isFs) {
            if (mounted) setState(() => _isLiveFullscreen = isFs);
          },
        );

      case TvNavSection.movies:
        return TiviMateCatalogView(
          service: widget.service,
          mode: CatalogMediaMode.movies,
          categories: _vodCategories,
          vodStreams: _vodStreams,
          favorites: _favorites,
          isLoading: _loadingVod,
          loadError: _vodError,
          onRetry: () => _loadVodData(forceRefresh: true),
          onOpenVod: _openVodDetail,
          onOpenSeries: _openSeriesDetail,
        );

      case TvNavSection.series:
        return TiviMateCatalogView(
          service: widget.service,
          mode: CatalogMediaMode.series,
          categories: _seriesCategories,
          seriesItems: _seriesItems,
          favorites: _favorites,
          isLoading: _loadingSeries,
          loadError: _seriesError,
          onRetry: () => _loadSeriesData(forceRefresh: true),
          onOpenVod: _openVodDetail,
          onOpenSeries: _openSeriesDetail,
        );

      case TvNavSection.search:
        return _buildGlobalSearchView();

      case TvNavSection.favorites:
        return _buildFavoritesView();

      case TvNavSection.settings:
        return _buildSettingsView();
    }
  }

  // ===========================================================================
  // GLOBAL SEARCH (LIVE TV + MOVIES + SERIES)
  // ===========================================================================
  Widget _buildGlobalSearchView() {
    final q = _searchQuery;
    final liveMatches = q.isEmpty
        ? <LiveStream>[]
        : _liveStreams
            .where((e) => e.name.toLowerCase().contains(q))
            .take(18)
            .toList();
    final vodMatches = q.isEmpty
        ? <VodStream>[]
        : _vodStreams
            .where((e) => e.name.toLowerCase().contains(q))
            .take(18)
            .toList();
    final seriesMatches = q.isEmpty
        ? <SeriesItem>[]
        : _seriesItems
            .where((e) => e.name.toLowerCase().contains(q))
            .take(18)
            .toList();

    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Pencarian Global',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: 520,
            child: TvTextField(
              controller: _searchController,
              autofocus: true,
              label: 'Cari Saluran, Film, atau Series',
              hint: 'Ketik kata kunci pencarian...',
              icon: Icons.search_rounded,
              textInputAction: TextInputAction.search,
            ),
          ),
          const SizedBox(height: 18),
          Expanded(
            child: q.isEmpty
                ? const Center(
                    child: Text(
                      'Tekan OK pada kotak pencarian di atas untuk mencari saluran Live TV, Movies, atau Series.',
                      style: TextStyle(color: AppTheme.textSecondary, fontSize: 14),
                    ),
                  )
                : (liveMatches.isEmpty &&
                        vodMatches.isEmpty &&
                        seriesMatches.isEmpty)
                    ? Center(
                        child: Text(
                          'Tidak ada hasil untuk "$q".',
                          style: const TextStyle(
                            color: AppTheme.textSecondary,
                            fontSize: 14,
                          ),
                        ),
                      )
                    : ListView(
                        children: [
                          if (liveMatches.isNotEmpty) ...[
                            _SearchSectionTitle(
                              'Live TV (${liveMatches.length})',
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: liveMatches.map((ch) {
                                return SizedBox(
                                  width: 245,
                                  child: TvFocusable(
                                    borderRadius: BorderRadius.circular(7),
                                    focusBorderColor: AppTheme.focusHighlight,
                                    onPressed: () =>
                                        _openLivePlayerFromSearch(ch),
                                    builder: (_, isFocused) => Container(
                                      padding: const EdgeInsets.all(10),
                                      color: isFocused
                                          ? AppTheme.accentBlue
                                          : AppTheme.surfacePanel,
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: 34,
                                            height: 34,
                                            child: ch.streamIcon.isNotEmpty
                                                ? CachedNetworkImage(
                                                    imageUrl: ch.streamIcon,
                                                    fit: BoxFit.contain,
                                                    errorWidget: (_, __, ___) =>
                                                        const Icon(
                                                      Icons.live_tv_rounded,
                                                      size: 20,
                                                    ),
                                                  )
                                                : const Icon(
                                                    Icons.live_tv_rounded,
                                                    size: 20,
                                                  ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              ch.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: isFocused
                                                    ? Colors.white
                                                    : AppTheme.textPrimary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 20),
                          ],
                          if (vodMatches.isNotEmpty) ...[
                            _SearchSectionTitle(
                              'Movies (${vodMatches.length})',
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: vodMatches.map((vod) {
                                return _SearchPosterTile(
                                  title: vod.name,
                                  imageUrl: vod.streamIcon,
                                  fallbackIcon: Icons.movie_rounded,
                                  onPressed: () => _openVodDetail(vod),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 20),
                          ],
                          if (seriesMatches.isNotEmpty) ...[
                            _SearchSectionTitle(
                              'Series (${seriesMatches.length})',
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: seriesMatches.map((s) {
                                return _SearchPosterTile(
                                  title: s.name,
                                  imageUrl: s.cover,
                                  fallbackIcon: Icons.tv_rounded,
                                  onPressed: () => _openSeriesDetail(s),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // FAVORITES
  // ===========================================================================
  Widget _buildFavoritesView() {
    final filtered = _favorites.where((fav) {
      return _favoriteFilter == null || fav.type == _favoriteFilter;
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Favorites',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '(${filtered.length} item)',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _FilterChipButton(
                label: 'Semua',
                selected: _favoriteFilter == null,
                onPressed: () => setState(() => _favoriteFilter = null),
              ),
              const SizedBox(width: 8),
              _FilterChipButton(
                label: 'Live TV',
                selected: _favoriteFilter == FavoriteType.live,
                onPressed: () =>
                    setState(() => _favoriteFilter = FavoriteType.live),
              ),
              const SizedBox(width: 8),
              _FilterChipButton(
                label: 'Movies',
                selected: _favoriteFilter == FavoriteType.vod,
                onPressed: () =>
                    setState(() => _favoriteFilter = FavoriteType.vod),
              ),
              const SizedBox(width: 8),
              _FilterChipButton(
                label: 'Series',
                selected: _favoriteFilter == FavoriteType.series,
                onPressed: () =>
                    setState(() => _favoriteFilter = FavoriteType.series),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Text(
                      'Belum ada favorit. Tekan lama OK pada saluran Live TV atau tambahkan dari detail film/series.',
                      style: TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  )
                : GridView.builder(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 4,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 1.7,
                    ),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final fav = filtered[index];
                      return TvFocusable(
                        autofocus: index == 0,
                        borderRadius: BorderRadius.circular(7),
                        focusBorderColor: AppTheme.focusHighlight,
                        onPressed: () => _openFavoriteItem(fav),
                        onLongPress: () => _toggleFavorite(fav),
                        builder: (_, isFocused) {
                          return Container(
                            padding: const EdgeInsets.all(12),
                            color: isFocused
                                ? AppTheme.accentBlue
                                : AppTheme.surfacePanel,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: AppTheme.background,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: fav.imageUrl.isNotEmpty
                                          ? CachedNetworkImage(
                                              imageUrl: fav.imageUrl,
                                              fit: BoxFit.cover,
                                              errorWidget: (_, __, ___) =>
                                                  const Icon(
                                                Icons.star_rounded,
                                                color: AppTheme.warning,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.star_rounded,
                                              color: AppTheme.warning,
                                            ),
                                    ),
                                    const SizedBox(width: 10),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isFocused
                                            ? Colors.white.withAlpha(45)
                                            : AppTheme.surfaceElevated,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        fav.type.name.toUpperCase(),
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    ExcludeFocus(
                                      child: IconButton(
                                        onPressed: () => _toggleFavorite(fav),
                                        icon: Icon(
                                          Icons.delete_outline_rounded,
                                          size: 18,
                                          color: isFocused
                                              ? Colors.white
                                              : AppTheme.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const Spacer(),
                                Text(
                                  fav.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: isFocused
                                        ? Colors.white
                                        : AppTheme.textPrimary,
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
        ],
      ),
    );
  }

  void _openFavoriteItem(FavoriteItem fav) {
    if (fav.type == FavoriteType.live) {
      final matchIdx = _liveStreams.indexWhere((e) => e.streamId == fav.id);
      if (matchIdx >= 0) {
        _openLivePlayerFromSearch(_liveStreams[matchIdx]);
      } else {
        _openLivePlayerFromSearch(
          LiveStream(
            num: 0,
            name: fav.title,
            streamId: fav.id,
            streamIcon: fav.imageUrl,
            epgChannelId: '',
            categoryId: fav.categoryId,
            tvArchive: 0,
          ),
        );
      }
    } else if (fav.type == FavoriteType.vod) {
      _openVodDetail(
        VodStream(
          num: 0,
          name: fav.title,
          streamId: fav.id,
          streamIcon: fav.imageUrl,
          rating: '',
          rating5Based: 0,
          categoryId: fav.categoryId,
          containerExtension:
              fav.extraExtension.isNotEmpty ? fav.extraExtension : 'mp4',
          added: '',
        ),
      );
    } else {
      _openSeriesDetail(
        SeriesItem(
          num: 0,
          name: fav.title,
          seriesId: fav.id,
          cover: fav.imageUrl,
          plot: '',
          cast: '',
          director: '',
          genre: '',
          releaseDate: '',
          rating: '',
          rating5Based: 0,
          categoryId: fav.categoryId,
        ),
      );
    }
  }

  // ===========================================================================
  // SETTINGS & ACCOUNT INFO
  // ===========================================================================
  Widget _buildSettingsView() {
    final user = widget.authResponse.userInfo;
    final server = widget.authResponse.serverInfo;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Settings & Info Akun',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Informasi Akun Xtream
              Expanded(
                flex: 6,
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppTheme.surfacePanel,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.account_circle_rounded,
                            color: AppTheme.accentBlueBright,
                            size: 24,
                          ),
                          const SizedBox(width: 10),
                          const Text(
                            'Akun Xtream Codes',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: user.isActive
                                  ? AppTheme.success.withAlpha(35)
                                  : AppTheme.danger.withAlpha(35),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: user.isActive
                                    ? AppTheme.success
                                    : AppTheme.danger,
                              ),
                            ),
                            child: Text(
                              user.status.toUpperCase(),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: user.isActive
                                    ? AppTheme.success
                                    : AppTheme.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      _InfoRow('Username', user.username),
                      _InfoRow(
                        'Masa Aktif (exp_date)',
                        '${user.formattedExpDate} (${user.remainingDaysLabel})',
                      ),
                      _InfoRow(
                        'Batas Koneksi (max_connections)',
                        '${user.activeCons} aktif / ${user.maxConnections} maksimal',
                      ),
                      _InfoRow('Tanggal Dibuat', user.formattedCreatedAt),
                      _InfoRow(
                        'Server URL',
                        widget.service.credentials.normalizedUrl,
                      ),
                      _InfoRow('Zona Waktu Server', server.timezone),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              // Preferensi & Logout
              Expanded(
                flex: 5,
                child: Column(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: AppTheme.surfacePanel,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppTheme.borderSubtle),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Preferensi Pemutar',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Format Stream Live TV',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TvFocusable(
                                  borderRadius: BorderRadius.circular(7),
                                  onPressed: () async {
                                    await StorageService.saveLiveFormat('ts');
                                    setState(() => _liveFormat = 'ts');
                                  },
                                  builder: (_, isFocused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    alignment: Alignment.center,
                                    color: _liveFormat == 'ts'
                                        ? AppTheme.accentBlue
                                        : (isFocused
                                            ? AppTheme.surfaceHover
                                            : AppTheme.surfaceElevated),
                                    child: Text(
                                      'MPEG-TS (.ts)',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: _liveFormat == 'ts'
                                            ? Colors.white
                                            : AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TvFocusable(
                                  borderRadius: BorderRadius.circular(7),
                                  onPressed: () async {
                                    await StorageService.saveLiveFormat('m3u8');
                                    setState(() => _liveFormat = 'm3u8');
                                  },
                                  builder: (_, isFocused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    alignment: Alignment.center,
                                    color: _liveFormat == 'm3u8'
                                        ? AppTheme.accentBlue
                                        : (isFocused
                                            ? AppTheme.surfaceHover
                                            : AppTheme.surfaceElevated),
                                    child: Text(
                                      'HLS (.m3u8)',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: _liveFormat == 'm3u8'
                                            ? Colors.white
                                            : AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Rasio Aspek Default: ${_defaultAspectRatio.toUpperCase()}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: ['fit', '16:9', '4:3', 'fill', 'stretch']
                                .map((ratio) {
                              final selected = _defaultAspectRatio == ratio;
                              return TvFocusable(
                                borderRadius: BorderRadius.circular(6),
                                onPressed: () async {
                                  await StorageService.saveAspectRatio(ratio);
                                  setState(() => _defaultAspectRatio = ratio);
                                },
                                builder: (_, isFocused) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 7,
                                  ),
                                  color: selected
                                      ? AppTheme.accentBlue
                                      : (isFocused
                                          ? AppTheme.surfaceHover
                                          : AppTheme.surfaceElevated),
                                  child: Text(
                                    ratio.toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: selected
                                          ? Colors.white
                                          : AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Decoder Video: ${decoderModeLabel(_decoderMode)}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ('hw_plus', 'HW+ (MediaCodec)'),
                              ('hw', 'HW (GPU)'),
                              ('sw', 'SW (CPU)'),
                            ].map((entry) {
                              final modeKey = entry.$1;
                              final modeText = entry.$2;
                              final selected = _decoderMode == modeKey;
                              return TvFocusable(
                                borderRadius: BorderRadius.circular(6),
                                onPressed: () => _switchDecoderMode(modeKey),
                                builder: (_, isFocused) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 7,
                                  ),
                                  color: selected
                                      ? AppTheme.accentBlue
                                      : (isFocused
                                          ? AppTheme.surfaceHover
                                          : AppTheme.surfaceElevated),
                                  child: Text(
                                    modeText,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: selected
                                          ? Colors.white
                                          : AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'HW+ paling mulus untuk Android TV; ganti ke HW jika gambar gelap.',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.textMuted,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Output Audio: ${audioOutputLabel(_audioOutput)}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TvFocusable(
                                  borderRadius: BorderRadius.circular(6),
                                  onPressed: () =>
                                      _switchAudioOutput('audiotrack'),
                                  builder: (_, isFocused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 9,
                                    ),
                                    alignment: Alignment.center,
                                    color: _audioOutput == 'audiotrack'
                                        ? AppTheme.accentBlue
                                        : (isFocused
                                            ? AppTheme.surfaceHover
                                            : AppTheme.surfaceElevated),
                                    child: Text(
                                      'AudioTrack',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: _audioOutput == 'audiotrack'
                                            ? Colors.white
                                            : AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TvFocusable(
                                  borderRadius: BorderRadius.circular(6),
                                  onPressed: () =>
                                      _switchAudioOutput('opensles'),
                                  builder: (_, isFocused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 9,
                                    ),
                                    alignment: Alignment.center,
                                    color: _audioOutput == 'opensles'
                                        ? AppTheme.accentBlue
                                        : (isFocused
                                            ? AppTheme.surfaceHover
                                            : AppTheme.surfaceElevated),
                                    child: Text(
                                      'OpenSL ES',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: _audioOutput == 'opensles'
                                            ? Colors.white
                                            : AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Sinkronisasi Audio (Offset): ${formatAudioDelayMs(_audioDelayMs)}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TvFocusable(
                                  borderRadius: BorderRadius.circular(6),
                                  onPressed: () =>
                                      _updateAudioDelay(_audioDelayMs - 50),
                                  builder: (_, isFocused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    alignment: Alignment.center,
                                    color: isFocused
                                        ? AppTheme.accentBlue
                                        : AppTheme.surfaceElevated,
                                    child: const Text(
                                      '-50 ms',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TvFocusable(
                                  borderRadius: BorderRadius.circular(6),
                                  onPressed: () => _updateAudioDelay(0),
                                  builder: (_, isFocused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    alignment: Alignment.center,
                                    color: isFocused
                                        ? AppTheme.accentBlue
                                        : AppTheme.surfaceElevated,
                                    child: const Text(
                                      'Reset',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TvFocusable(
                                  borderRadius: BorderRadius.circular(6),
                                  onPressed: () =>
                                      _updateAudioDelay(_audioDelayMs + 50),
                                  builder: (_, isFocused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    alignment: Alignment.center,
                                    color: isFocused
                                        ? AppTheme.accentBlue
                                        : AppTheme.surfaceElevated,
                                    child: const Text(
                                      '+50 ms',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Panel Penyimpanan & Cache
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: AppTheme.surfacePanel,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppTheme.borderSubtle),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.cleaning_services_rounded,
                                color: AppTheme.accentBlueBright,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              const Text(
                                'Penyimpanan & Cache',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                _loadingCacheSize
                                    ? 'Menghitung...'
                                    : 'Cache saat ini: ${CacheService.formatBytes(_cacheSizeBytes)}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.accentBlueBright,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Auto-clear aktif (batas 100 MB & tiap launch) • Buffer video RAM-only (maks. 48 MB)',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TvFocusable(
                            borderRadius: BorderRadius.circular(7),
                            onPressed: _clearCacheManually,
                            builder: (_, isFocused) => Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              color: isFocused
                                  ? AppTheme.accentBlue
                                  : AppTheme.surfaceElevated,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (_clearingCache)
                                    const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  else
                                    Icon(
                                      Icons.delete_sweep_rounded,
                                      size: 18,
                                      color: isFocused
                                          ? Colors.white
                                          : AppTheme.accentBlueBright,
                                    ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _clearingCache
                                        ? 'Membersihkan Cache...'
                                        : 'Hapus Cache Sekarang',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: isFocused
                                          ? Colors.white
                                          : AppTheme.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TvFocusable(
                      borderRadius: BorderRadius.circular(7),
                      onPressed: () {
                        _loadLiveData(forceRefresh: true);
                        _vodLoaded = false;
                        _seriesLoaded = false;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Daftar saluran sedang diperbarui...'),
                          ),
                        );
                      },
                      builder: (_, isFocused) => Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        color: isFocused
                            ? AppTheme.accentBlue
                            : AppTheme.surfacePanel,
                        child: Row(
                          children: [
                            Icon(
                              Icons.sync_rounded,
                              color: isFocused
                                  ? Colors.white
                                  : AppTheme.accentBlueBright,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'Perbarui Semua Playlist & EPG',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: isFocused
                                    ? Colors.white
                                    : AppTheme.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TvFocusable(
                      borderRadius: BorderRadius.circular(7),
                      onPressed: _confirmLogout,
                      builder: (_, isFocused) => Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                        color: isFocused
                            ? AppTheme.danger
                            : AppTheme.danger.withAlpha(40),
                        child: Row(
                          children: [
                            Icon(
                              Icons.logout_rounded,
                              color: isFocused ? Colors.white : AppTheme.danger,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'Logout & Ganti Akun Xtream',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: isFocused ? Colors.white : AppTheme.danger,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SearchSectionTitle extends StatelessWidget {
  final String text;
  const _SearchSectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 14.5,
        fontWeight: FontWeight.w700,
        color: AppTheme.accentBlueBright,
      ),
    );
  }
}

class _SearchPosterTile extends StatelessWidget {
  final String title;
  final String imageUrl;
  final IconData fallbackIcon;
  final VoidCallback onPressed;

  const _SearchPosterTile({
    required this.title,
    required this.imageUrl,
    required this.fallbackIcon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 118,
      height: 184,
      child: TvFocusable(
        borderRadius: BorderRadius.circular(7),
        focusBorderColor: AppTheme.focusHighlight,
        focusScale: 1.04,
        onPressed: onPressed,
        builder: (_, isFocused) => Container(
          color: AppTheme.surfacePanel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: imageUrl.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: imageUrl,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) =>
                            Icon(fallbackIcon, color: AppTheme.textMuted),
                      )
                    : Icon(fallbackIcon, color: AppTheme.textMuted),
              ),
              Container(
                padding: const EdgeInsets.all(6),
                color: isFocused ? AppTheme.accentBlue : AppTheme.surfacePanel,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: isFocused ? Colors.white : AppTheme.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterChipButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  const _FilterChipButton({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      borderRadius: BorderRadius.circular(6),
      onPressed: onPressed,
      builder: (_, isFocused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        color: selected
            ? AppTheme.accentBlue
            : (isFocused ? AppTheme.surfaceHover : AppTheme.surfacePanel),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppTheme.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 205,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
