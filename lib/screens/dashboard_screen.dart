import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../models/xtream_models.dart';
import '../services/storage_service.dart';
import '../services/xtream_service.dart';
import '../theme/app_theme.dart';
import '../widgets/epg_banner.dart';
import '../widgets/tv_focusable.dart';
import '../widgets/tv_sidebar.dart';
import '../widgets/tv_text_field.dart';
import 'login_screen.dart';
import 'player_screen.dart';
import 'series_detail_screen.dart';
import 'vod_detail_screen.dart';

/// Tata letak utama TV Dashboard dengan Sidebar collapsible, panel kategori,
/// daftar saluran/VOD/Series, EPG singkat, Favorit, dan Pengaturan/Info Akun.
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

class _DashboardScreenState extends State<DashboardScreen> {
  TvNavSection _selectedSection = TvNavSection.liveTv;
  bool _sidebarExpanded = true;

  final Map<TvNavSection, FocusNode> _sidebarNodes = {
    TvNavSection.liveTv: FocusNode(),
    TvNavSection.movies: FocusNode(),
    TvNavSection.series: FocusNode(),
    TvNavSection.favorites: FocusNode(),
    TvNavSection.settings: FocusNode(),
  };

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  // Data Live TV
  List<XtreamCategory> _liveCategories = [];
  List<LiveStream> _liveStreams = [];
  String _selectedLiveCategory = 'all';
  bool _loadingLive = true;
  LiveStream? _focusedLiveChannel;
  List<EpgListing> _focusedEpg = [];
  bool _loadingEpg = false;
  Timer? _epgDebounce;

  // Data Movies (VOD)
  List<XtreamCategory> _vodCategories = [];
  List<VodStream> _vodStreams = [];
  String _selectedVodCategory = 'all';
  bool _loadingVod = false;
  bool _vodLoaded = false;

  // Data Series
  List<XtreamCategory> _seriesCategories = [];
  List<SeriesItem> _seriesItems = [];
  String _selectedSeriesCategory = 'all';
  bool _loadingSeries = false;
  bool _seriesLoaded = false;

  // Favorit & Pengaturan
  List<FavoriteItem> _favorites = [];
  FavoriteType? _favoriteFilter;
  String _liveFormat = 'ts';
  String _defaultAspectRatio = 'fit';

  String? _loadError;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      if (_searchQuery != _searchController.text.trim()) {
        setState(() => _searchQuery = _searchController.text.trim().toLowerCase());
      }
    });
    _initDashboard();
  }

  Future<void> _initDashboard() async {
    _favorites = await StorageService.loadFavorites();
    _liveFormat = await StorageService.loadLiveFormat();
    _defaultAspectRatio = await StorageService.loadAspectRatio();
    await _loadLiveData();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _sidebarNodes[TvNavSection.liveTv]?.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _epgDebounce?.cancel();
    _searchController.dispose();
    for (final node in _sidebarNodes.values) {
      node.dispose();
    }
    widget.service.dispose();
    super.dispose();
  }

  Future<void> _loadLiveData({bool forceRefresh = false}) async {
    if (!forceRefresh && _liveStreams.isNotEmpty) return;
    setState(() {
      _loadingLive = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        widget.service.getLiveCategories(),
        widget.service.getLiveStreams(),
      ]);
      if (!mounted) return;
      final categories = results[0] as List<XtreamCategory>;
      final streams = results[1] as List<LiveStream>;
      setState(() {
        _liveCategories = [
          const XtreamCategory(categoryId: 'all', categoryName: 'Semua Saluran'),
          ...categories,
        ];
        _liveStreams = streams;
        _selectedLiveCategory = 'all';
        _loadingLive = false;
        if (streams.isNotEmpty) {
          _focusedLiveChannel = streams.first;
        }
      });
      if (streams.isNotEmpty) {
        _fetchEpgForChannel(streams.first);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingLive = false;
        _loadError = 'Gagal memuat Live TV: $e';
      });
    }
  }

  Future<void> _loadVodData({bool forceRefresh = false}) async {
    if (!forceRefresh && _vodLoaded) return;
    setState(() {
      _loadingVod = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        widget.service.getVodCategories(),
        widget.service.getVodStreams(),
      ]);
      if (!mounted) return;
      final categories = results[0] as List<XtreamCategory>;
      final streams = results[1] as List<VodStream>;
      setState(() {
        _vodCategories = [
          const XtreamCategory(categoryId: 'all', categoryName: 'Semua Film'),
          ...categories,
        ];
        _vodStreams = streams;
        _selectedVodCategory = 'all';
        _loadingVod = false;
        _vodLoaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingVod = false;
        _loadError = 'Gagal memuat daftar film: $e';
      });
    }
  }

  Future<void> _loadSeriesData({bool forceRefresh = false}) async {
    if (!forceRefresh && _seriesLoaded) return;
    setState(() {
      _loadingSeries = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        widget.service.getSeriesCategories(),
        widget.service.getSeries(),
      ]);
      if (!mounted) return;
      final categories = results[0] as List<XtreamCategory>;
      final items = results[1] as List<SeriesItem>;
      setState(() {
        _seriesCategories = [
          const XtreamCategory(categoryId: 'all', categoryName: 'Semua Series'),
          ...categories,
        ];
        _seriesItems = items;
        _selectedSeriesCategory = 'all';
        _loadingSeries = false;
        _seriesLoaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingSeries = false;
        _loadError = 'Gagal memuat daftar series: $e';
      });
    }
  }

  void _fetchEpgForChannel(LiveStream channel) {
    setState(() => _focusedLiveChannel = channel);
    _epgDebounce?.cancel();
    _epgDebounce = Timer(const Duration(milliseconds: 280), () async {
      if (!mounted) return;
      setState(() => _loadingEpg = true);
      final listings = await widget.service.getShortEpg(channel.streamId);
      if (!mounted || _focusedLiveChannel?.streamId != channel.streamId) return;
      setState(() {
        _focusedEpg = listings;
        _loadingEpg = false;
      });
    });
  }

  void _onSelectSection(TvNavSection section) {
    if (_selectedSection == section) return;
    _searchController.clear();
    setState(() {
      _selectedSection = section;
      _loadError = null;
    });
    if (section == TvNavSection.liveTv) {
      _loadLiveData();
    } else if (section == TvNavSection.movies) {
      _loadVodData();
    } else if (section == TvNavSection.series) {
      _loadSeriesData();
    } else if (section == TvNavSection.favorites) {
      StorageService.loadFavorites().then((list) {
        if (mounted) setState(() => _favorites = list);
      });
    }
  }

  bool _isFavoriteItem(FavoriteType type, int id) {
    return _favorites.any((e) => e.uniqueKey == '${type.name}_$id');
  }

  Future<void> _toggleFavorite(FavoriteItem item) async {
    final updated = await StorageService.toggleFavorite(item);
    if (mounted) setState(() => _favorites = updated);
  }

  void _openLivePlayer(List<LiveStream> playlist, int index) {
    final ch = playlist[index];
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
          initialIndex: index,
          initialLiveFormat: _liveFormat,
        ),
      ),
    )
        .then((_) async {
      final favs = await StorageService.loadFavorites();
      final fmt = await StorageService.loadLiveFormat();
      if (mounted) {
        setState(() {
          _favorites = favs;
          _liveFormat = fmt;
        });
      }
    });
  }

  void _openVodDetail(VodStream vod) {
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
            borderRadius: BorderRadius.circular(10),
            onPressed: () => Navigator.of(ctx).pop(false),
            builder: (_, isFocused) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              color: isFocused ? AppTheme.surfaceHover : AppTheme.surface,
              child: const Text('Batal'),
            ),
          ),
          TvFocusable(
            borderRadius: BorderRadius.circular(10),
            onPressed: () => Navigator.of(ctx).pop(true),
            builder: (_, isFocused) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              color: isFocused ? AppTheme.danger : AppTheme.danger.withAlpha(200),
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
      await StorageService.clearCredentials();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  List<LiveStream> get _filteredLiveStreams {
    return _liveStreams.where((item) {
      final matchesCat = _selectedLiveCategory == 'all' ||
          item.categoryId == _selectedLiveCategory;
      final matchesSearch = _searchQuery.isEmpty ||
          item.name.toLowerCase().contains(_searchQuery);
      return matchesCat && matchesSearch;
    }).toList();
  }

  List<VodStream> get _filteredVodStreams {
    return _vodStreams.where((item) {
      final matchesCat = _selectedVodCategory == 'all' ||
          item.categoryId == _selectedVodCategory;
      final matchesSearch = _searchQuery.isEmpty ||
          item.name.toLowerCase().contains(_searchQuery);
      return matchesCat && matchesSearch;
    }).toList();
  }

  List<SeriesItem> get _filteredSeriesItems {
    return _seriesItems.where((item) {
      final matchesCat = _selectedSeriesCategory == 'all' ||
          item.categoryId == _selectedSeriesCategory;
      final matchesSearch = _searchQuery.isEmpty ||
          item.name.toLowerCase().contains(_searchQuery);
      return matchesCat && matchesSearch;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Row(
          children: [
            TvSidebar(
              selectedSection: _selectedSection,
              isExpanded: _sidebarExpanded,
              onSidebarFocusChanged: (hasFocus) {
                if (_sidebarExpanded != hasFocus) {
                  setState(() => _sidebarExpanded = hasFocus);
                }
              },
              onSelectSection: _onSelectSection,
              username: widget.authResponse.userInfo.username,
              itemFocusNodes: _sidebarNodes,
            ),
            Expanded(
              child: FocusTraversalGroup(
                policy: OrderedTraversalPolicy(),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 22, 16),
                  child: _buildSectionContent(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionContent() {
    switch (_selectedSection) {
      case TvNavSection.liveTv:
        return _buildLiveTvView();
      case TvNavSection.movies:
        return _buildMoviesView();
      case TvNavSection.series:
        return _buildSeriesView();
      case TvNavSection.favorites:
        return _buildFavoritesView();
      case TvNavSection.settings:
        return _buildSettingsView();
    }
  }

  Widget _buildHeaderSearchBar({
    required String title,
    required String subtitle,
    required VoidCallback onRefresh,
  }) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                ),
              ),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: 310,
          child: TvTextField(
            controller: _searchController,
            label: 'Cari',
            hint: 'Ketik judul atau saluran...',
            icon: Icons.search_rounded,
            textInputAction: TextInputAction.search,
          ),
        ),
        const SizedBox(width: 12),
        TvFocusable(
          borderRadius: BorderRadius.circular(12),
          onPressed: onRefresh,
          builder: (_, isFocused) => Container(
            height: 54,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            color: isFocused ? AppTheme.surfaceHover : AppTheme.surface,
            child: const Icon(
              Icons.refresh_rounded,
              color: AppTheme.accentGoldBright,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryList({
    required List<XtreamCategory> categories,
    required String selectedId,
    required ValueChanged<String> onSelect,
  }) {
    return Container(
      width: 225,
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderSubtle),
      ),
      child: FocusTraversalGroup(
        policy: OrderedTraversalPolicy(),
        child: ListView.separated(
          padding: const EdgeInsets.all(10),
          itemCount: categories.length,
          separatorBuilder: (_, __) => const SizedBox(height: 6),
          itemBuilder: (context, index) {
            final cat = categories[index];
            final isSelected = cat.categoryId == selectedId;
            return TvFocusable(
              borderRadius: BorderRadius.circular(10),
              focusScale: 1.02,
              onPressed: () => onSelect(cat.categoryId),
              builder: (_, isFocused) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  color: isSelected
                      ? AppTheme.accentGold.withAlpha(42)
                      : (isFocused ? AppTheme.surfaceHover : Colors.transparent),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          cat.categoryName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: isSelected || isFocused
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: isSelected
                                ? AppTheme.accentGoldBright
                                : AppTheme.textPrimary,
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
    );
  }

  Widget _buildLiveTvView() {
    final channels = _filteredLiveStreams;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeaderSearchBar(
          title: 'Live TV',
          subtitle: '${channels.length} saluran tersedia  •  Format: ${_liveFormat.toUpperCase()}',
          onRefresh: () => _loadLiveData(forceRefresh: true),
        ),
        const SizedBox(height: 14),
        EpgBanner(
          channel: _focusedLiveChannel,
          listings: _focusedEpg,
          isLoading: _loadingEpg,
        ),
        const SizedBox(height: 14),
        Expanded(
          child: _loadingLive
              ? const Center(
                  child: CircularProgressIndicator(color: AppTheme.accentGold),
                )
              : _loadError != null
                  ? _buildErrorState(_loadError!, () => _loadLiveData(forceRefresh: true))
                  : Row(
                      children: [
                        _buildCategoryList(
                          categories: _liveCategories,
                          selectedId: _selectedLiveCategory,
                          onSelect: (id) {
                            setState(() => _selectedLiveCategory = id);
                          },
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: channels.isEmpty
                              ? _buildEmptyState('Tidak ada saluran di kategori ini.')
                              : FocusTraversalGroup(
                                  policy: OrderedTraversalPolicy(),
                                  child: GridView.builder(
                                    gridDelegate:
                                        const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 3,
                                      mainAxisSpacing: 12,
                                      crossAxisSpacing: 12,
                                      childAspectRatio: 2.55,
                                    ),
                                    itemCount: channels.length,
                                    itemBuilder: (context, index) {
                                      final ch = channels[index];
                                      final isFav = _isFavoriteItem(
                                        FavoriteType.live,
                                        ch.streamId,
                                      );
                                      return TvFocusable(
                                        borderRadius: BorderRadius.circular(12),
                                        focusScale: 1.03,
                                        onFocus: () => _fetchEpgForChannel(ch),
                                        onPressed: () =>
                                            _openLivePlayer(channels, index),
                                        builder: (_, isFocused) {
                                          return Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 10,
                                            ),
                                            color: isFocused
                                                ? AppTheme.surfaceElevated
                                                : AppTheme.surface,
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 48,
                                                  height: 48,
                                                  padding: const EdgeInsets.all(4),
                                                  decoration: BoxDecoration(
                                                    color: AppTheme.background,
                                                    borderRadius:
                                                        BorderRadius.circular(8),
                                                  ),
                                                  child: ch.streamIcon.isNotEmpty
                                                      ? CachedNetworkImage(
                                                          imageUrl: ch.streamIcon,
                                                          fit: BoxFit.contain,
                                                          errorWidget: (_, __, ___) =>
                                                              const Icon(
                                                            Icons.tv_rounded,
                                                            color: AppTheme.textMuted,
                                                          ),
                                                        )
                                                      : const Icon(
                                                          Icons.tv_rounded,
                                                          color: AppTheme.textMuted,
                                                        ),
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
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 13.5,
                                                          fontWeight: isFocused
                                                              ? FontWeight.w700
                                                              : FontWeight.w600,
                                                          color: AppTheme.textPrimary,
                                                        ),
                                                      ),
                                                      if (ch.num > 0)
                                                        Text(
                                                          'CH ${ch.num}',
                                                          style: const TextStyle(
                                                            fontSize: 11,
                                                            color:
                                                                AppTheme.accentCyan,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                                if (isFav)
                                                  const Icon(
                                                    Icons.star_rounded,
                                                    color: AppTheme
                                                        .accentGoldBright,
                                                    size: 18,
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
    );
  }

  Widget _buildMoviesView() {
    final movies = _filteredVodStreams;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeaderSearchBar(
          title: 'Movies (VOD)',
          subtitle: '${movies.length} film tersedia',
          onRefresh: () => _loadVodData(forceRefresh: true),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: _loadingVod
              ? const Center(
                  child: CircularProgressIndicator(color: AppTheme.accentGold),
                )
              : _loadError != null
                  ? _buildErrorState(_loadError!, () => _loadVodData(forceRefresh: true))
                  : Row(
                      children: [
                        _buildCategoryList(
                          categories: _vodCategories,
                          selectedId: _selectedVodCategory,
                          onSelect: (id) {
                            setState(() => _selectedVodCategory = id);
                          },
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: movies.isEmpty
                              ? _buildEmptyState('Tidak ada film di kategori ini.')
                              : FocusTraversalGroup(
                                  policy: OrderedTraversalPolicy(),
                                  child: GridView.builder(
                                    gridDelegate:
                                        const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 5,
                                      mainAxisSpacing: 14,
                                      crossAxisSpacing: 14,
                                      childAspectRatio: 0.64,
                                    ),
                                    itemCount: movies.length,
                                    itemBuilder: (context, index) {
                                      final vod = movies[index];
                                      final isFav = _isFavoriteItem(
                                        FavoriteType.vod,
                                        vod.streamId,
                                      );
                                      return _PosterCard(
                                        title: vod.name,
                                        imageUrl: vod.streamIcon,
                                        rating: vod.rating,
                                        badge: vod.containerExtension.toUpperCase(),
                                        isFavorite: isFav,
                                        fallbackIcon: Icons.movie_rounded,
                                        onPressed: () => _openVodDetail(vod),
                                      );
                                    },
                                  ),
                                ),
                        ),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _buildSeriesView() {
    final list = _filteredSeriesItems;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeaderSearchBar(
          title: 'Series',
          subtitle: '${list.length} serial tersedia',
          onRefresh: () => _loadSeriesData(forceRefresh: true),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: _loadingSeries
              ? const Center(
                  child: CircularProgressIndicator(color: AppTheme.accentGold),
                )
              : _loadError != null
                  ? _buildErrorState(
                      _loadError!,
                      () => _loadSeriesData(forceRefresh: true),
                    )
                  : Row(
                      children: [
                        _buildCategoryList(
                          categories: _seriesCategories,
                          selectedId: _selectedSeriesCategory,
                          onSelect: (id) {
                            setState(() => _selectedSeriesCategory = id);
                          },
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: list.isEmpty
                              ? _buildEmptyState('Tidak ada serial di kategori ini.')
                              : FocusTraversalGroup(
                                  policy: OrderedTraversalPolicy(),
                                  child: GridView.builder(
                                    gridDelegate:
                                        const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 5,
                                      mainAxisSpacing: 14,
                                      crossAxisSpacing: 14,
                                      childAspectRatio: 0.64,
                                    ),
                                    itemCount: list.length,
                                    itemBuilder: (context, index) {
                                      final item = list[index];
                                      final isFav = _isFavoriteItem(
                                        FavoriteType.series,
                                        item.seriesId,
                                      );
                                      return _PosterCard(
                                        title: item.name,
                                        imageUrl: item.cover,
                                        rating: item.rating,
                                        badge: 'SERIES',
                                        isFavorite: isFav,
                                        fallbackIcon: Icons.tv_rounded,
                                        onPressed: () => _openSeriesDetail(item),
                                      );
                                    },
                                  ),
                                ),
                        ),
                      ],
                    ),
        ),
      ],
    );
  }

  Widget _buildFavoritesView() {
    final filtered = _favorites.where((fav) {
      final typeOk = _favoriteFilter == null || fav.type == _favoriteFilter;
      final searchOk = _searchQuery.isEmpty ||
          fav.title.toLowerCase().contains(_searchQuery);
      return typeOk && searchOk;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeaderSearchBar(
          title: 'Favorit',
          subtitle: '${filtered.length} item tersimpan',
          onRefresh: () async {
            final list = await StorageService.loadFavorites();
            if (mounted) setState(() => _favorites = list);
          },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _FilterChipButton(
              label: 'Semua',
              selected: _favoriteFilter == null,
              onPressed: () => setState(() => _favoriteFilter = null),
            ),
            const SizedBox(width: 10),
            _FilterChipButton(
              label: 'Live TV',
              selected: _favoriteFilter == FavoriteType.live,
              onPressed: () =>
                  setState(() => _favoriteFilter = FavoriteType.live),
            ),
            const SizedBox(width: 10),
            _FilterChipButton(
              label: 'Movies',
              selected: _favoriteFilter == FavoriteType.vod,
              onPressed: () =>
                  setState(() => _favoriteFilter = FavoriteType.vod),
            ),
            const SizedBox(width: 10),
            _FilterChipButton(
              label: 'Series',
              selected: _favoriteFilter == FavoriteType.series,
              onPressed: () =>
                  setState(() => _favoriteFilter = FavoriteType.series),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: filtered.isEmpty
              ? _buildEmptyState(
                  'Belum ada favorit. Tambahkan dari detail film/series atau saat menonton di player.',
                )
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    childAspectRatio: 1.55,
                  ),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final fav = filtered[index];
                    return TvFocusable(
                      borderRadius: BorderRadius.circular(14),
                      onPressed: () => _openFavoriteItem(fav),
                      builder: (_, isFocused) {
                        return Container(
                          padding: const EdgeInsets.all(14),
                          color: isFocused
                              ? AppTheme.surfaceElevated
                              : AppTheme.surface,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: AppTheme.background,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: fav.imageUrl.isNotEmpty
                                        ? CachedNetworkImage(
                                            imageUrl: fav.imageUrl,
                                            fit: BoxFit.cover,
                                            errorWidget: (_, __, ___) =>
                                                const Icon(
                                              Icons.star_rounded,
                                              color: AppTheme.accentGold,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.star_rounded,
                                            color: AppTheme.accentGold,
                                          ),
                                  ),
                                  const SizedBox(width: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.accentGold.withAlpha(35),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      fav.type.name.toUpperCase(),
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: AppTheme.accentGoldBright,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  ExcludeFocus(
                                    child: IconButton(
                                      onPressed: () => _toggleFavorite(fav),
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: AppTheme.textSecondary,
                                        size: 20,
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
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPrimary,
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
    );
  }

  void _openFavoriteItem(FavoriteItem fav) {
    if (fav.type == FavoriteType.live) {
      final matchIdx = _liveStreams.indexWhere((e) => e.streamId == fav.id);
      if (matchIdx >= 0) {
        _openLivePlayer(_liveStreams, matchIdx);
      } else {
        final fallback = LiveStream(
          num: 0,
          name: fav.title,
          streamId: fav.id,
          streamIcon: fav.imageUrl,
          epgChannelId: '',
          categoryId: fav.categoryId,
          tvArchive: 0,
        );
        _openLivePlayer([fallback], 0);
      }
    } else if (fav.type == FavoriteType.vod) {
      final vod = VodStream(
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
      );
      _openVodDetail(vod);
    } else {
      final series = SeriesItem(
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
      );
      _openSeriesDetail(series);
    }
  }

  Widget _buildSettingsView() {
    final user = widget.authResponse.userInfo;
    final server = widget.authResponse.serverInfo;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Pengaturan & Info Akun',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Informasi langganan Xtream Codes, preferensi pemutar video, dan manajemen sesi.',
            style: TextStyle(fontSize: 14, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Kartu Informasi Akun Xtream
              Expanded(
                flex: 6,
                child: Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.account_circle_rounded,
                            color: AppTheme.accentGoldBright,
                            size: 28,
                          ),
                          const SizedBox(width: 10),
                          const Text(
                            'Status Akun Xtream Codes',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: user.isActive
                                  ? AppTheme.success.withAlpha(40)
                                  : AppTheme.danger.withAlpha(40),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: user.isActive
                                    ? AppTheme.success
                                    : AppTheme.danger,
                              ),
                            ),
                            child: Text(
                              user.status.toUpperCase(),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: user.isActive
                                    ? AppTheme.success
                                    : AppTheme.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 28),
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
                        'Jenis Akun',
                        user.isTrial ? 'Trial' : 'Reguler / Premium',
                      ),
                      _InfoRow(
                        'Server URL',
                        widget.service.credentials.normalizedUrl,
                      ),
                      _InfoRow('Zona Waktu Server', server.timezone),
                      if (user.allowedOutputFormats.isNotEmpty)
                        _InfoRow(
                          'Format Didukung',
                          user.allowedOutputFormats.join(', ').toUpperCase(),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 18),
              // Panel Preferensi & Logout
              Expanded(
                flex: 5,
                child: Column(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.borderSubtle),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Preferensi Video Player',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Format Stream Live TV Default',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TvFocusable(
                                  borderRadius: BorderRadius.circular(10),
                                  onPressed: () async {
                                    await StorageService.saveLiveFormat('ts');
                                    setState(() => _liveFormat = 'ts');
                                  },
                                  builder: (_, isFocused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    alignment: Alignment.center,
                                    color: _liveFormat == 'ts'
                                        ? AppTheme.accentGold
                                        : (isFocused
                                            ? AppTheme.surfaceHover
                                            : AppTheme.surfaceElevated),
                                    child: Text(
                                      'MPEG-TS (.ts)',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: _liveFormat == 'ts'
                                            ? AppTheme.background
                                            : AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TvFocusable(
                                  borderRadius: BorderRadius.circular(10),
                                  onPressed: () async {
                                    await StorageService.saveLiveFormat('m3u8');
                                    setState(() => _liveFormat = 'm3u8');
                                  },
                                  builder: (_, isFocused) => Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    alignment: Alignment.center,
                                    color: _liveFormat == 'm3u8'
                                        ? AppTheme.accentGold
                                        : (isFocused
                                            ? AppTheme.surfaceHover
                                            : AppTheme.surfaceElevated),
                                    child: Text(
                                      'HLS (.m3u8)',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: _liveFormat == 'm3u8'
                                            ? AppTheme.background
                                            : AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Rasio Aspek Default: ${_defaultAspectRatio.toUpperCase()}',
                            style: const TextStyle(
                              fontSize: 13,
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
                                borderRadius: BorderRadius.circular(8),
                                onPressed: () async {
                                  await StorageService.saveAspectRatio(ratio);
                                  setState(() => _defaultAspectRatio = ratio);
                                },
                                builder: (_, isFocused) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  color: selected
                                      ? AppTheme.accentCyan
                                      : (isFocused
                                          ? AppTheme.surfaceHover
                                          : AppTheme.surfaceElevated),
                                  child: Text(
                                    ratio.toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: selected
                                          ? AppTheme.background
                                          : AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    TvFocusable(
                      borderRadius: BorderRadius.circular(14),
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
                          horizontal: 20,
                          vertical: 15,
                        ),
                        color: isFocused
                            ? AppTheme.surfaceHover
                            : AppTheme.surface,
                        child: const Row(
                          children: [
                            Icon(Icons.sync_rounded, color: AppTheme.accentCyan),
                            SizedBox(width: 12),
                            Text(
                              'Segarkan Semua Playlist',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TvFocusable(
                      borderRadius: BorderRadius.circular(14),
                      onPressed: _confirmLogout,
                      builder: (_, isFocused) => Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 15,
                        ),
                        color: isFocused
                            ? AppTheme.danger
                            : AppTheme.danger.withAlpha(45),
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
                                fontSize: 15,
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

  Widget _buildEmptyState(String message) {
    return Center(
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 15, color: AppTheme.textSecondary),
      ),
    );
  }

  Widget _buildErrorState(String message, VoidCallback onRetry) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 48,
            color: AppTheme.danger,
          ),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 15),
          ),
          const SizedBox(height: 16),
          TvFocusable(
            onPressed: onRetry,
            builder: (_, isFocused) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
              color: isFocused ? AppTheme.accentGoldBright : AppTheme.accentGold,
              child: const Text(
                'Coba Lagi',
                style: TextStyle(
                  color: AppTheme.background,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PosterCard extends StatelessWidget {
  final String title;
  final String imageUrl;
  final String rating;
  final String badge;
  final bool isFavorite;
  final IconData fallbackIcon;
  final VoidCallback onPressed;

  const _PosterCard({
    required this.title,
    required this.imageUrl,
    required this.rating,
    required this.badge,
    required this.isFavorite,
    required this.fallbackIcon,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      borderRadius: BorderRadius.circular(14),
      focusScale: 1.05,
      onPressed: onPressed,
      builder: (_, isFocused) {
        return Container(
          color: isFocused ? AppTheme.surfaceElevated : AppTheme.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (imageUrl.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: imageUrl,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Container(
                          color: AppTheme.background,
                          child: Icon(
                            fallbackIcon,
                            size: 42,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      )
                    else
                      Container(
                        color: AppTheme.background,
                        child: Icon(
                          fallbackIcon,
                          size: 42,
                          color: AppTheme.textMuted,
                        ),
                      ),
                    if (rating.isNotEmpty)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withAlpha(190),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.star_rounded,
                                color: AppTheme.accentGoldBright,
                                size: 13,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                rating,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (isFavorite)
                      const Positioned(
                        top: 8,
                        right: 8,
                        child: Icon(
                          Icons.star_rounded,
                          color: AppTheme.accentGoldBright,
                          size: 20,
                        ),
                      ),
                    if (badge.isNotEmpty)
                      Positioned(
                        bottom: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.accentCyan.withAlpha(220),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            badge,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.background,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isFocused ? FontWeight.w700 : FontWeight.w600,
                    color: AppTheme.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        );
      },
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
      borderRadius: BorderRadius.circular(10),
      onPressed: onPressed,
      builder: (_, isFocused) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        color: selected
            ? AppTheme.accentGold
            : (isFocused ? AppTheme.surfaceHover : AppTheme.surface),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: selected ? AppTheme.background : AppTheme.textPrimary,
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
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 210,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13.5,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: const TextStyle(
                fontSize: 14,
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
